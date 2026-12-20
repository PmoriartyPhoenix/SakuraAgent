import Testing
import Foundation
@testable import SakuraAgent

struct ChildProcessEnvironmentTests {
    @Test func loaderVariablesAreRemovedAndTheRestKept() {
        let base = [
            "PATH": "/usr/bin", "HOME": "/Users/x",
            "DYLD_INSERT_LIBRARIES": "/tmp/__preview.dylib", "DYLD_FRAMEWORK_PATH": "/tmp",
            "__XPC_DYLD_INSERT_LIBRARIES": "/tmp/__preview.dylib",
        ]
        #expect(ChildProcessEnvironment.scrubbed(base) == ["PATH": "/usr/bin", "HOME": "/Users/x"])
    }

    @Test func aChildProgramDoesNotSeeInjectedLibraries() async throws {
        // `/usr/bin/env` prints what it was given; the scrubbed environment must not contain DYLD_ entries.
        var output: [String] = []
        for await line in FoundationProcessRunner().run(executableURL: URL(fileURLWithPath: "/usr/bin/env"), arguments: [], environment: ["PATH": "/usr/bin", "DYLD_INSERT_LIBRARIES": "/nowhere.dylib"]) {
            output.append(line.text)
        }
        #expect(output.contains("PATH=/usr/bin"))
        #expect(!output.contains { $0.hasPrefix("DYLD_") })
    }
}
